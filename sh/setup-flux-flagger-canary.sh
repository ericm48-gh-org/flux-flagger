#!/bin/bash

# set -x

# Setup Flagger-Canary-K8s

usage(){
   			echo " "
   			echo " "
   			echo " "
   			echo "Usage:   $0		-Script that sets up Flux/Flagger Canaries."
   			echo " "
   			echo " -H/-h				-Display this help message."
   			echo " "
   			echo " Example: "
   			echo " $0 -mc /home/ubuntu/nkp.conf"
   			echo " "   			
	exit 1
}

targetMCKC=''

arg_parse() {
	
	for (( i=1; i<=$#; i++)); do
		
		case ${!i} in
		
		  -mc)
		  		# targetMCKC -mc
		  	  k=$(($i+1))
				 	targetMCKC="${!k}"
				 	;;		
	
	    -H)
					usage
					exit 3
	        ;;
	
	    -h)
					usage
					exit 3
					;;
	
	    --H)
					usage
					exit 3
	        ;;
	
	    --h)
					usage
					exit 3
					;;
	
	    -help)
					usage
					exit 3
	        ;;
	
	    --help)
					usage
					exit 3
					;;
			
			*)
					#echo "[$i]: ${!i}"
		
		
		esac
	
	  
	done

}

access_mgmt_cluster() {

  if [ ! -f "$targetMCKC" ]
	 then
	   echo "File $targetMCKC does not exist!"
	   exit 2
	fi

	echo " "
	echo "Using KubeConfig: $targetMCKC"	
	echo " "

	export KUBECONFIG="$targetMCKC"
	
	echo "K8s Nodes:"
	
	kubectl get nodes	
		
}

add_repo_install_flagger() {

	helm repo add flagger https://flagger.app
	helm repo update
	
	helm upgrade -i flagger flagger/flagger \
	--namespace kommander \
	--set cmd.timeout=30m \
	--set metricsServer=http://kube-prometheus-stack-prometheus:9090  

}

add_gitrepo() {

	mkdir -p /dev2/eric/master/
	cd /dev2/eric/master/
	git clone https://github.com/ericm48-gh-org/flux-flagger.git

}

setup_k8s() {
	# Create NS test

	kubectl create ns test

	helm upgrade -i flagger-loadtester flagger/loadtester \
	--namespace=test \
	--set cmd.timeout=1h
 

	# Apply the CRD
	cd /dev2/eric/master/flux-flagger/crd
	kubectl apply -f ./crd-traefik-ingressroute.yaml


	# Add / Reconfigure the Webhook
	cd /dev2/eric/master/flux-flagger/impl/nkp/policies
	kubectl apply -f ./network-policy-kommander-flux-allow-webhooks.yaml 

	# Setup HPA
	cd /dev2/eric/master/flux-flagger/impl/nkp/spring-cloud-petclinic
	kubectl apply -f ./hpa-spring-cloud-petclinic-service.yaml

	# Deploy Petclinic -Initial  Recall no LB-Service.. && flagger has :8080
	cd /dev2/eric/master/flux-flagger/projects/nkp/spring-cloud-petclinic
	kubectl apply -f deployment-spring-cloud-petclinic-service.yaml

	# Deploy Canary
	cd /dev2/eric/master/flux-flagger/projects/nkp/spring-cloud-petclinic
	
	kubectl apply -f canary-spring-cloud-petclinic-service-bg.yaml

	# Check Status of Canary, Takes a little bit. Then show
	kubectl get events
	
	kubectl describe canaries.flagger.app spring-cloud-petclinic-service
	
	# Check Canary-Services, should see 3x
	kubectl get svc

}


#
# Main Flow
#

	if [ "$1" == "--help" ] || [  "$1" == "--H" ] || [ "$1" == "--h" ] || [  "$1" == "-H" ] || [ "$1" == "-h" ]
	  then
	    usage
	fi


 	if [ $# -lt 2 ]
 		then

 			echo ""
 			echo "" 		
 			echo "****ERROR: No Target-Management-Cluster-KubeConfig specified!"
 			echo ""
 			echo "" 		
 		
			usage
			
			exit 33
			
 	fi	
	
	arg_parse "$@"

	access_mgmt_cluster
	
	#add_repo_install_flagger
	#add_gitrepo	
	#setup_k8s






